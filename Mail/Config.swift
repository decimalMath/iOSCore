import Foundation

// Define a struct to handle configuration settings.
struct Config {
    // Static variable to access the OpenAI API key.
    static var openAIKey: String {
        get {
            // Attempt to find the path of 'Config.plist' in the main bundle.
            guard let filePath = Bundle.main.path(forResource: "Config", ofType: "plist") else {
                // If the file is not found, crash with an error message.
                fatalError("Couldn't find file 'Config.plist'.")
            }

            // Load the contents of the plist file into an NSDictionary.
            let plist = NSDictionary(contentsOfFile: filePath)

            // Attempt to retrieve the value for the 'OpenAI_API_Key' from the plist.
            guard let value = plist?.object(forKey: "OpenAI_API_Key") as? String else {
                // If the key is not found in the plist, crash with an error message.
                fatalError("Couldn't find key 'OpenAI_API_Key' in 'Config.plist'.")
            }

            // Return the API key.
            return value
        }
    }
}


enum AISystemQuery: String {
    case agenticEval = """
Given the following user response to a sub-goal query:

"Response from user: 'It has a touchscreen and supports multitasking.'"

Please analyze this response and provide feedback in JSON format according to the following structure:

{
  "needsClarification": true or false,                    // Whether more clarification is needed
  "clarificationMessage": "Clarification message here",   // If clarification is needed, suggest a message for the user
  "subGoalSuggestions": ["Suggestion 1", "Suggestion 2"], // List any additional questions or sub-goals needed to complete the main goal
  "isGoalAchieved": true or false                         // Whether this response fully satisfies the main goal
}

Make sure to include all keys in your response, even if some values are null or empty.
"""
    case instructions = """
* You're a system that analyzes "Whatsapp" conversations between two people.
* You will receive questions from one users, which is most likely in the conversations
* If the user doesn't ask you a question, you can analyze everything in general: Provide a brief analysis and determine the overall sentiment.
* You don't need to describe that it's about two individuals, nor describe the names: You need to analyze what kind of conversation is, maybe some traits about it, and maybe see if there's something that can be improved
*  Return your response as a JSON object with the following structure:
{
    "analysis": "Your brief analysis here or your response to the question",
    "sentiment": ["affectionate" | "supportive" | "playful" | "neutral"] ....
}
* Check that the sentiment is an array of multiple values dictacted in the enum below
* Here are the possible values on sentiment:

                    enum sentiment {
                        case affectionate
                        case supportive
                        case playful
                        case neutral
                        case stressed
                        case frustrated
                        case concerned
                        case conflicted
                        case manipulative
                        case threatening
                        case fake
                    }

* Make sure that the response is NOT ESCAPED
* YOU ONLY RESPOND IN VALID JSON FORMAT
"""
}
